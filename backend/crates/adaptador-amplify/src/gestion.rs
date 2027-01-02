//! Repositorio de gestión sobre el Data API. Casi todo es una llamada a
//! una función de la migración 7 (`/rest/rpc/<fn>`), que corre con el
//! token del usuario: la base decide si es docente o admin.

use async_trait::async_trait;
use serde::Deserialize;
use serde_json::json;
use uuid::Uuid;

use aplicacion::puertos::RepositorioGestion;
use aplicacion::Contexto;
use dominio::gestion::{
    roles_desde, CursoGestionado, MiContexto, Miembro, NotaAlumno, NuevaEvaluacion, NuevaLeccion, NuevoModulo, Rol, UsuarioId,
};
use dominio::ids::*;
use dominio::institucion::Slug;
use dominio::{ErrorDominio, Resultado};

use crate::cliente::ClienteAmplify;

#[derive(Deserialize)]
struct FilaContexto {
    tenant_id: Uuid,
    institucion: String,
    nombre: Option<String>,
    roles: Vec<String>,
    #[serde(default)]
    acceso_vence: Option<String>,
    #[serde(default)]
    doble_factor: Option<bool>,
}

#[derive(Deserialize)]
struct FilaGestionado {
    curso_id: Uuid,
    titulo: String,
    descripcion: String,
    estado: String,
    categoria: Option<String>,
    modulos: u32,
    lecciones: u32,
    evaluaciones: u32,
    inscritos: u32,
}

#[derive(Deserialize)]
struct FilaNota {
    alumno_id: String,
    nombre: String,
    lecciones_completadas: u32,
    lecciones_total: u32,
    intentos: u32,
    mejor_nota: Option<f64>,
    aprobado: bool,
    certificado: Option<String>,
}

#[derive(Deserialize)]
struct FilaMiembro {
    usuario_id: String,
    nombre: String,
    roles: Vec<String>,
    desde: String,
    #[serde(default)]
    es_yo: bool,
}

#[derive(Deserialize)]
struct FilaBorrada {
    #[allow(dead_code)]
    id: Uuid,
}

fn borrada(filas: Vec<FilaBorrada>, que: &'static str) -> Resultado<()> {
    if filas.is_empty() {
        // 0 filas = no existe O no tienes permiso: no revelamos cuál.
        Err(ErrorDominio::NoEncontrado(que))
    } else {
        Ok(())
    }
}

#[async_trait]
impl RepositorioGestion for ClienteAmplify {
    async fn mi_contexto(&self, ctx: &Contexto, slug: &Slug) -> Resultado<MiContexto> {
        let filas: Vec<FilaContexto> = self.rpc(ctx, "mi_contexto", json!({ "p_slug": slug.as_str() })).await?;
        let f = filas.into_iter().next().ok_or(ErrorDominio::NoEncontrado("institución"))?;
        let acceso_vence = f.acceso_vence.as_deref().map(dominio::acceso::Fecha::parse).transpose().ok().flatten();
        Ok(MiContexto {
            tenant: TenantId(f.tenant_id),
            institucion: f.institucion,
            nombre: f.nombre,
            roles: roles_desde(&f.roles),
            acceso_vence,
            doble_factor: f.doble_factor,
        })
    }

    async fn cursos_gestionados(&self, ctx: &Contexto, tenant: TenantId) -> Resultado<Vec<CursoGestionado>> {
        let filas: Vec<FilaGestionado> = self.rpc(ctx, "cursos_que_gestiono", json!({ "p_tenant": tenant.0 })).await?;
        let ids: Vec<Uuid> = filas.iter().map(|f| f.curso_id).collect();
        let equipo = self.equipo_por_curso(ctx, &ids).await;
        filas
            .into_iter()
            .map(|f| {
                Ok(CursoGestionado {
                    id: CursoId(f.curso_id),
                    titulo: f.titulo,
                    descripcion: f.descripcion,
                    estado: f.estado.parse()?,
                    categoria: f.categoria,
                    modulos: f.modulos,
                    lecciones: f.lecciones,
                    evaluaciones: f.evaluaciones,
                    inscritos: f.inscritos,
                    equipo: equipo.get(&f.curso_id).cloned().unwrap_or_default(),
                })
            })
            .collect()
    }

    async fn crear_modulo(&self, ctx: &Contexto, curso: CursoId, nuevo: &NuevoModulo) -> Resultado<ModuloId> {
        let id: Uuid = self.rpc(ctx, "crear_modulo", json!({ "p_curso": curso.0, "p_titulo": nuevo.titulo })).await?;
        Ok(ModuloId(id))
    }

    async fn eliminar_modulo(&self, ctx: &Contexto, modulo: ModuloId) -> Resultado<()> {
        let filas = self.borrar(ctx, "modulos", &[("id", format!("eq.{modulo}")), ("select", "id".into())]).await?;
        borrada(filas, "módulo")
    }

    async fn crear_leccion(&self, ctx: &Contexto, modulo: ModuloId, n: &NuevaLeccion) -> Resultado<LeccionId> {
        let id: Uuid = self
            .rpc(
                ctx,
                "crear_leccion",
                json!({
                    "p_modulo": modulo.0,
                    "p_titulo": n.titulo,
                    "p_tipo": n.tipo.como_texto(),
                    "p_duracion_min": n.duracion_min,
                    "p_cuerpo": n.cuerpo,
                    "p_video_proveedor": n.video.as_ref().map(|v| v.proveedor().como_texto()),
                    "p_video_id": n.video.as_ref().map(|v| v.id()),
                }),
            )
            .await?;
        Ok(LeccionId(id))
    }

    async fn eliminar_leccion(&self, ctx: &Contexto, leccion: LeccionId) -> Resultado<()> {
        let filas = self.borrar(ctx, "lecciones", &[("id", format!("eq.{leccion}")), ("select", "id".into())]).await?;
        borrada(filas, "lección")
    }

    async fn crear_evaluacion(&self, ctx: &Contexto, curso: CursoId, n: &NuevaEvaluacion) -> Resultado<EvaluacionId> {
        let preguntas: Vec<_> = n
            .preguntas
            .iter()
            .map(|p| {
                json!({
                    "enunciado": p.enunciado,
                    "puntaje": p.puntaje,
                    "opciones": p.opciones.iter().map(|o| json!({ "texto": o.texto, "correcta": o.correcta })).collect::<Vec<_>>(),
                })
            })
            .collect();
        let id: Uuid = self
            .rpc(
                ctx,
                "crear_evaluacion",
                json!({
                    "p_curso": curso.0,
                    "p_modulo": n.modulo.map(|m| m.0),
                    "p_titulo": n.titulo,
                    "p_nota_aprobacion": n.nota_aprobacion,
                    "p_max_intentos": n.max_intentos,
                    "p_preguntas": preguntas,
                }),
            )
            .await?;
        Ok(EvaluacionId(id))
    }

    async fn notas(&self, ctx: &Contexto, curso: CursoId) -> Resultado<Vec<NotaAlumno>> {
        let filas: Vec<FilaNota> = self.rpc(ctx, "notas_del_curso", json!({ "p_curso": curso.0 })).await?;
        Ok(filas
            .into_iter()
            .map(|f| NotaAlumno {
                alumno: f.alumno_id,
                nombre: f.nombre,
                completadas: f.lecciones_completadas,
                total: f.lecciones_total,
                intentos: f.intentos,
                mejor_nota: f.mejor_nota,
                aprobado: f.aprobado,
                certificado: f.certificado,
            })
            .collect())
    }

    async fn miembros(&self, ctx: &Contexto, tenant: TenantId) -> Resultado<Vec<Miembro>> {
        let filas: Vec<FilaMiembro> = self.rpc(ctx, "miembros_institucion", json!({ "p_tenant": tenant.0 })).await?;
        filas
            .into_iter()
            .map(|f| {
                Ok(Miembro {
                    usuario: UsuarioId::parse(&f.usuario_id)?,
                    nombre: f.nombre,
                    roles: roles_desde(&f.roles),
                    desde: f.desde,
                    es_yo: f.es_yo,
                })
            })
            .collect()
    }

    async fn asignar_rol(&self, ctx: &Contexto, tenant: TenantId, usuario: &UsuarioId, rol: Rol) -> Resultado<()> {
        let _: serde_json::Value =
            self.rpc(ctx, "asignar_rol", json!({ "p_tenant": tenant.0, "p_usuario": usuario.as_str(), "p_rol": rol.como_texto() })).await?;
        Ok(())
    }

    async fn quitar_rol(&self, ctx: &Contexto, tenant: TenantId, usuario: &UsuarioId, rol: Rol) -> Resultado<()> {
        let _: serde_json::Value =
            self.rpc(ctx, "quitar_rol", json!({ "p_tenant": tenant.0, "p_usuario": usuario.as_str(), "p_rol": rol.como_texto() })).await?;
        Ok(())
    }
}

#[cfg(test)]
mod tests;
