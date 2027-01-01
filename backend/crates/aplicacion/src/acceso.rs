//! Casos de uso de /cartec-dashboard (solo admin): correos autorizados,
//! sus periodos y pagos, los planes y el equipo.
//!
//! Cada uno valida la entrada (tipos del dominio) y delega en el puerto;
//! quién puede hacer qué lo decide la base con su RLS y sus funciones.

use dominio::acceso::{motivo_corto, Autorizado, Fecha, NuevoPlan, PagoManual, PagoRegistrado, Periodo, PeriodoDado, Plan};
use dominio::gestion::Rol;
use dominio::identidad::{Email, NombrePersona};
use dominio::ids::{AutorizadoId, PlanId};
use dominio::{ErrorDominio, Resultado};

use crate::{Contexto, Lms};

/// Lo que llega del panel para dar un periodo (aceptar o renovar).
#[derive(Debug, Clone, Default)]
pub struct PeriodoEntrada {
    pub plan_id: String,
    pub inicio: Option<String>,
    pub monto_centimos: Option<i64>,
    /// None = sin pago registrado (p. ej. beca). Con método, se registra.
    pub metodo: Option<String>,
    pub referencia: Option<String>,
}

impl PeriodoEntrada {
    fn validar(&self) -> Resultado<Periodo> {
        let pago = match self.metodo.as_deref().map(str::trim).filter(|m| !m.is_empty()) {
            Some(m) => Some(PagoManual::nuevo(self.monto_centimos, m, self.referencia.as_deref())?),
            None if self.monto_centimos.is_some() => {
                return Err(ErrorDominio::validacion("elige cómo pagó (efectivo, Yape, transferencia...)"))
            }
            None => None,
        };
        Ok(Periodo {
            plan: self.plan_id.parse()?,
            inicio: self.inicio.as_deref().map(str::trim).filter(|s| !s.is_empty()).map(Fecha::parse).transpose()?,
            pago,
        })
    }
}

impl Lms {
    pub async fn autorizados(&self, ctx: &Contexto, slug: &str) -> Resultado<Vec<Autorizado>> {
        let contexto = self.mi_contexto(ctx, slug).await?;
        self.acceso.autorizados(ctx, contexto.tenant).await
    }

    /// Alta: la academia registra el correo de quien pagó, con su periodo.
    pub async fn autorizar(
        &self,
        ctx: &Contexto,
        slug: &str,
        email: &str,
        nombre: &str,
        entrada: &PeriodoEntrada,
    ) -> Resultado<(AutorizadoId, PeriodoDado)> {
        let email = Email::parse(email)?;
        let nombre = NombrePersona::parse(nombre)?;
        let periodo = entrada.validar()?;
        let contexto = self.mi_contexto(ctx, slug).await?;
        let r = self.acceso.autorizar(ctx, contexto.tenant, &email, &nombre, &periodo).await?;
        tracing::info!(autorizado = %r.0, vence = %r.1.vence, pago = periodo.pago.is_some(), "correo autorizado");
        Ok(r)
    }

    pub async fn renovar_acceso(&self, ctx: &Contexto, autorizado: &str, entrada: &PeriodoEntrada) -> Resultado<PeriodoDado> {
        ctx.requiere_sesion()?;
        let id: AutorizadoId = autorizado.parse()?;
        let periodo = entrada.validar()?;
        let dado = self.acceso.renovar(ctx, id, &periodo).await?;
        tracing::info!(autorizado = %id, vence = %dado.vence, pago = periodo.pago.is_some(), "acceso renovado");
        Ok(dado)
    }

    pub async fn revocar_acceso(&self, ctx: &Contexto, autorizado: &str, motivo: Option<&str>) -> Resultado<()> {
        ctx.requiere_sesion()?;
        let id: AutorizadoId = autorizado.parse()?;
        self.acceso.revocar(ctx, id, motivo_corto(motivo)?.as_deref()).await?;
        tracing::info!(autorizado = %id, "acceso revocado");
        Ok(())
    }

    pub async fn restaurar_acceso(&self, ctx: &Contexto, autorizado: &str) -> Resultado<()> {
        ctx.requiere_sesion()?;
        self.acceso.restaurar(ctx, autorizado.parse()?).await
    }

    pub async fn editar_autorizado(&self, ctx: &Contexto, autorizado: &str, nombre: &str, email: &str) -> Resultado<()> {
        ctx.requiere_sesion()?;
        let (nombre, email) = (NombrePersona::parse(nombre)?, Email::parse(email)?);
        self.acceso.editar(ctx, autorizado.parse()?, &nombre, &email).await
    }

    pub async fn pagos(&self, ctx: &Contexto, slug: &str, autorizado: Option<&str>) -> Resultado<Vec<PagoRegistrado>> {
        let autorizado: Option<AutorizadoId> = autorizado.filter(|a| !a.trim().is_empty()).map(str::parse).transpose()?;
        let contexto = self.mi_contexto(ctx, slug).await?;
        self.acceso.pagos(ctx, contexto.tenant, autorizado).await
    }

    /// Perfil del alumno (solo admin de su academia; lo revisa la base).
    pub async fn perfil_alumno(&self, ctx: &Contexto, autorizado: &str) -> Resultado<dominio::acceso::PerfilAlumno> {
        ctx.requiere_sesion()?;
        self.acceso.perfil_alumno(ctx, autorizado.parse()?).await
    }

    pub async fn planes(&self, ctx: &Contexto, slug: &str) -> Resultado<Vec<Plan>> {
        let contexto = self.mi_contexto(ctx, slug).await?;
        self.acceso.planes(ctx, contexto.tenant).await
    }

    pub async fn crear_plan(
        &self,
        ctx: &Contexto,
        slug: &str,
        nombre: &str,
        duracion_dias: u32,
        precio_centimos: i64,
    ) -> Resultado<PlanId> {
        let plan = NuevoPlan::validar(nombre, duracion_dias, precio_centimos)?;
        let contexto = self.mi_contexto(ctx, slug).await?;
        self.acceso.crear_plan(ctx, contexto.tenant, &plan).await
    }

    pub async fn activar_plan(&self, ctx: &Contexto, plan: &str, activo: bool) -> Resultado<()> {
        ctx.requiere_sesion()?;
        self.acceso.activar_plan(ctx, plan.parse()?, activo).await
    }

    /// Equipo: rol de docente o admin para alguien que ya tiene cuenta.
    /// Devuelve true si el rol quedó activo, false si quedó invitado.
    pub async fn dar_rol_por_correo(&self, ctx: &Contexto, slug: &str, email: &str, rol: &str) -> Resultado<bool> {
        let email = Email::parse(email)?;
        let rol: Rol = rol.parse()?;
        if rol == Rol::Alumno {
            return Err(ErrorDominio::validacion("a un alumno se le da acceso autorizando su correo, no con un rol"));
        }
        let contexto = self.mi_contexto(ctx, slug).await?;
        let activo = self.acceso.dar_rol_por_correo(ctx, contexto.tenant, &email, rol).await?;
        tracing::info!(rol = rol.como_texto(), activo, "rol dado por correo");
        Ok(activo)
    }
}
