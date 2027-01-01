//! Acceso por correo autorizado (migración 10) sobre el Data API.
//! Todo pasa por funciones de la base que revisan el rol de quien llama.

use async_trait::async_trait;
use reqwest::Method;
use serde::Deserialize;
use serde_json::json;
use uuid::Uuid;

use aplicacion::puertos::RepositorioAcceso;
use aplicacion::Contexto;
use dominio::acceso::{Autorizado, EstadoAcceso, Fecha, NuevoPlan, PagoRegistrado, Periodo, PeriodoDado, Plan};
use dominio::gestion::Rol;
use dominio::identidad::{Email, NombrePersona};
use dominio::ids::{AutorizadoId, PlanId, TenantId};
use dominio::institucion::Slug;
use dominio::{ErrorDominio, Resultado};

use crate::ClienteAmplify;

fn fecha(texto: Option<String>) -> Resultado<Option<Fecha>> {
    texto.map(|t| Fecha::parse(&t).map_err(|_| ErrorDominio::NoDisponible(format!("fecha inesperada de la base: {t}")))).transpose()
}

#[derive(Deserialize)]
struct FilaEstado {
    estado: String,
    vence: Option<String>,
    motivo: Option<String>,
}

#[derive(Deserialize)]
struct FilaAutorizado {
    id: Uuid,
    codigo: String,
    email: String,
    nombre: String,
    cuenta_creada: bool,
    plan: Option<String>,
    inicio: Option<String>,
    vence: Option<String>,
    estado: String,
    dias_restantes: Option<i32>,
    motivo_revocacion: Option<String>,
}

#[derive(Deserialize)]
struct FilaPago {
    id: Uuid,
    autorizado_id: Uuid,
    email: String,
    nombre: String,
    plan: String,
    monto_centimos: i64,
    moneda: String,
    metodo: String,
    referencia: Option<String>,
    pagado_en: String,
    inicio: String,
    vence: String,
    registrado_por: Option<String>,
}

#[derive(Deserialize)]
struct FilaAlta {
    autorizado_id: Uuid,
    inicio: String,
    vence: String,
}

#[derive(Deserialize)]
struct FilaPeriodo {
    inicio: String,
    vence: String,
}

#[derive(Deserialize)]
struct FilaPlan {
    id: Uuid,
    nombre: String,
    duracion_dias: u32,
    precio_centimos: i64,
    moneda: String,
    activo: bool,
}

#[derive(Deserialize)]
struct FilaId {
    id: Uuid,
}

fn args_periodo(periodo: &Periodo) -> serde_json::Value {
    json!({
        "p_plan": periodo.plan.0,
        "p_inicio": periodo.inicio.as_ref().map(Fecha::as_str),
        "p_monto_centimos": periodo.pago.as_ref().and_then(|p| p.monto_centimos),
        "p_metodo": periodo.pago.as_ref().map(|p| p.metodo.como_texto()),
        "p_referencia": periodo.pago.as_ref().and_then(|p| p.referencia.as_deref()),
    })
}

fn periodo_dado(filas: Vec<FilaPeriodo>) -> Resultado<PeriodoDado> {
    let f = filas.into_iter().next().ok_or(ErrorDominio::NoDisponible("la base no devolvió el periodo".into()))?;
    Ok(PeriodoDado { inicio: fecha(Some(f.inicio))?.expect("presente"), vence: fecha(Some(f.vence))?.expect("presente") })
}

#[async_trait]
impl RepositorioAcceso for ClienteAmplify {
    async fn correo_autorizado(&self, slug: &Slug, email: &Email) -> Resultado<bool> {
        self.rpc(&Contexto::visitante(), "correo_autorizado", json!({ "p_slug": slug.as_str(), "p_email": email.as_str() })).await
    }

    async fn activar_acceso(&self, ctx: &Contexto, slug: &Slug, nombre: Option<&NombrePersona>) -> Resultado<EstadoAcceso> {
        let filas: Vec<FilaEstado> =
            self.rpc(ctx, "activar_acceso", json!({ "p_slug": slug.as_str(), "p_nombre": nombre.map(|n| n.as_str()) })).await?;
        let f = filas.into_iter().next().ok_or(ErrorDominio::NoDisponible("activar_acceso sin respuesta".into()))?;
        EstadoAcceso::desde(&f.estado, fecha(f.vence)?, f.motivo)
    }

    async fn autorizados(&self, ctx: &Contexto, tenant: TenantId) -> Resultado<Vec<Autorizado>> {
        let filas: Vec<FilaAutorizado> = self.rpc(ctx, "autorizados_de", json!({ "p_tenant": tenant.0 })).await?;
        filas
            .into_iter()
            .map(|f| {
                Ok(Autorizado {
                    id: AutorizadoId(f.id),
                    codigo: f.codigo,
                    email: f.email,
                    nombre: f.nombre,
                    cuenta_creada: f.cuenta_creada,
                    plan: f.plan,
                    inicio: fecha(f.inicio)?,
                    vence: fecha(f.vence)?,
                    estado: f.estado,
                    dias_restantes: f.dias_restantes,
                    motivo_revocacion: f.motivo_revocacion,
                })
            })
            .collect()
    }

    async fn autorizar(
        &self,
        ctx: &Contexto,
        tenant: TenantId,
        email: &Email,
        nombre: &NombrePersona,
        periodo: &Periodo,
    ) -> Resultado<(AutorizadoId, PeriodoDado)> {
        let mut args = args_periodo(periodo);
        args["p_tenant"] = tenant.0.to_string().into();
        args["p_email"] = email.as_str().into();
        args["p_nombre"] = nombre.as_str().into();
        let filas: Vec<FilaAlta> = self.rpc(ctx, "autorizar_alumno", args).await?;
        let f = filas.into_iter().next().ok_or(ErrorDominio::NoDisponible("autorizar_alumno sin respuesta".into()))?;
        Ok((AutorizadoId(f.autorizado_id), periodo_dado(vec![FilaPeriodo { inicio: f.inicio, vence: f.vence }])?))
    }

    async fn renovar(&self, ctx: &Contexto, autorizado: AutorizadoId, periodo: &Periodo) -> Resultado<PeriodoDado> {
        let mut args = args_periodo(periodo);
        args["p_autorizado"] = autorizado.0.to_string().into();
        periodo_dado(self.rpc(ctx, "renovar_acceso", args).await?)
    }

    async fn revocar(&self, ctx: &Contexto, autorizado: AutorizadoId, motivo: Option<&str>) -> Resultado<()> {
        let _: serde_json::Value = self.rpc(ctx, "revocar_acceso", json!({ "p_autorizado": autorizado.0, "p_motivo": motivo })).await?;
        Ok(())
    }

    async fn restaurar(&self, ctx: &Contexto, autorizado: AutorizadoId) -> Resultado<()> {
        let _: serde_json::Value = self.rpc(ctx, "restaurar_acceso", json!({ "p_autorizado": autorizado.0 })).await?;
        Ok(())
    }

    async fn editar(&self, ctx: &Contexto, autorizado: AutorizadoId, nombre: &NombrePersona, email: &Email) -> Resultado<()> {
        let _: serde_json::Value = self
            .rpc(ctx, "editar_autorizado", json!({ "p_autorizado": autorizado.0, "p_nombre": nombre.as_str(), "p_email": email.as_str() }))
            .await?;
        Ok(())
    }

    async fn perfil_alumno(&self, ctx: &Contexto, autorizado: AutorizadoId) -> Resultado<dominio::acceso::PerfilAlumno> {
        use dominio::acceso::{CursoPerfil, PerfilAlumno, PeriodoPerfil};
        #[derive(Deserialize)]
        struct Periodo {
            plan: String,
            inicio: String,
            vence: String,
            cancelada: bool,
        }
        #[derive(Deserialize)]
        struct Curso {
            curso_id: String,
            titulo: String,
            inscrito_en: String,
            lecciones: i64,
            completadas: i64,
            certificado: Option<String>,
        }
        #[derive(Deserialize)]
        struct Fila {
            id: Uuid,
            codigo: String,
            email: String,
            nombre: String,
            cuenta_creada: bool,
            alta: String,
            revocado_en: Option<String>,
            motivo_revocacion: Option<String>,
            periodos: Vec<Periodo>,
            cursos: Vec<Curso>,
            aperturas_30_dias: i64,
            ultima_apertura: Option<String>,
        }
        let f: Fila = self.rpc(ctx, "perfil_alumno", json!({ "p_autorizado": autorizado.0 })).await?;
        Ok(PerfilAlumno {
            id: AutorizadoId(f.id),
            codigo: f.codigo,
            email: f.email,
            nombre: f.nombre,
            cuenta_creada: f.cuenta_creada,
            alta: f.alta,
            revocado_en: f.revocado_en,
            motivo_revocacion: f.motivo_revocacion,
            periodos: f
                .periodos
                .into_iter()
                .map(|p| PeriodoPerfil { plan: p.plan, inicio: p.inicio, vence: p.vence, cancelada: p.cancelada })
                .collect(),
            cursos: f
                .cursos
                .into_iter()
                .map(|c| CursoPerfil {
                    curso_id: c.curso_id,
                    titulo: c.titulo,
                    inscrito_en: c.inscrito_en,
                    lecciones: c.lecciones.max(0) as u64,
                    completadas: c.completadas.max(0) as u64,
                    certificado: c.certificado,
                })
                .collect(),
            aperturas_30_dias: f.aperturas_30_dias.max(0) as u64,
            ultima_apertura: f.ultima_apertura,
        })
    }

    async fn pagos(&self, ctx: &Contexto, tenant: TenantId, autorizado: Option<AutorizadoId>) -> Resultado<Vec<PagoRegistrado>> {
        let filas: Vec<FilaPago> =
            self.rpc(ctx, "pagos_de", json!({ "p_tenant": tenant.0, "p_autorizado": autorizado.map(|a| a.0) })).await?;
        filas
            .into_iter()
            .map(|f| {
                Ok(PagoRegistrado {
                    id: f.id,
                    autorizado: AutorizadoId(f.autorizado_id),
                    email: f.email,
                    nombre: f.nombre,
                    plan: f.plan,
                    monto_centimos: f.monto_centimos,
                    moneda: f.moneda,
                    metodo: f.metodo,
                    referencia: f.referencia,
                    pagado_en: f.pagado_en,
                    inicio: fecha(Some(f.inicio))?.expect("presente"),
                    vence: fecha(Some(f.vence))?.expect("presente"),
                    registrado_por: f.registrado_por,
                })
            })
            .collect()
    }

    async fn dar_rol_por_correo(&self, ctx: &Contexto, tenant: TenantId, email: &Email, rol: Rol) -> Resultado<bool> {
        let estado: String = self
            .rpc(ctx, "dar_rol_por_correo", json!({ "p_tenant": tenant.0, "p_email": email.as_str(), "p_rol": rol.como_texto() }))
            .await?;
        Ok(estado == "activo")
    }

    async fn permitir_intento(&self, clave: &str, max: u32, segundos: u32) -> Resultado<bool> {
        self.rpc(&Contexto::visitante(), "permitir_intento", json!({ "p_clave": clave, "p_max": max, "p_segundos": segundos })).await
    }

    async fn planes(&self, ctx: &Contexto, tenant: TenantId) -> Resultado<Vec<Plan>> {
        let filas: Vec<FilaPlan> = self
            .leer(
                ctx,
                "planes",
                &[
                    ("select", "id,nombre,duracion_dias,precio_centimos,moneda,activo".into()),
                    ("tenant_id", format!("eq.{}", tenant.0)),
                    ("order", "activo.desc,duracion_dias.asc,nombre.asc".into()),
                ],
            )
            .await?;
        Ok(filas
            .into_iter()
            .map(|f| Plan {
                id: PlanId(f.id),
                nombre: f.nombre,
                duracion_dias: f.duracion_dias,
                precio_centimos: f.precio_centimos,
                moneda: f.moneda,
                activo: f.activo,
            })
            .collect())
    }

    async fn crear_plan(&self, ctx: &Contexto, tenant: TenantId, plan: &NuevoPlan) -> Resultado<PlanId> {
        let filas: Vec<FilaId> = self
            .escribir(
                ctx,
                Method::POST,
                "planes",
                &[("select", "id".into())],
                json!({
                    "tenant_id": tenant.0,
                    "nombre": plan.nombre,
                    "duracion_dias": plan.duracion_dias,
                    "precio_centimos": plan.precio_centimos,
                }),
            )
            .await
            .map_err(|e| match e {
                ErrorDominio::Conflicto(_) => ErrorDominio::Conflicto("ya existe un plan con ese nombre".into()),
                otro => otro,
            })?;
        Ok(PlanId(filas.into_iter().next().ok_or(ErrorDominio::NoAutorizado)?.id))
    }

    async fn activar_plan(&self, ctx: &Contexto, plan: PlanId, activo: bool) -> Resultado<()> {
        // Si la RLS no deja (no es admin), PostgREST devuelve 0 filas.
        let filas: Vec<FilaId> = self
            .escribir(ctx, Method::PATCH, "planes", &[("id", format!("eq.{plan}")), ("select", "id".into())], json!({ "activo": activo }))
            .await?;
        if filas.is_empty() {
            return Err(ErrorDominio::NoAutorizado);
        }
        Ok(())
    }
}
