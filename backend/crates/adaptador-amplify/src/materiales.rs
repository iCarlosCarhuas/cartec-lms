//! Metadatos de materiales en el Data API. Registrar y marcar pasan por
//! funciones de la base (migración 8); leer y borrar son REST con la
//! RLS del usuario.

use async_trait::async_trait;
use serde::Deserialize;
use serde_json::json;
use uuid::Uuid;

use aplicacion::puertos::RepositorioMateriales;
use aplicacion::Contexto;
use dominio::ids::{CursoId, LeccionId, MaterialId, ModuloId};
use dominio::materiales::{tipo_permitido, ClaveObjeto, EstadoMaterial, Material, MaterialRegistrado, NuevoMaterial, UbicacionMaterial};
use dominio::{ErrorDominio, Resultado};

use crate::cliente::ClienteAmplify;

const COLUMNAS: &str = "id,curso_id,modulo_id,leccion_id,seccion,titulo,nombre_archivo,tipo_mime,tamano_bytes,estado,clave_s3";

#[derive(Deserialize)]
struct FilaRegistro {
    material_id: Uuid,
    clave_s3: String,
}

#[derive(Deserialize)]
struct FilaMaterial {
    id: Uuid,
    curso_id: Uuid,
    #[serde(default)]
    modulo_id: Option<Uuid>,
    leccion_id: Option<Uuid>,
    #[serde(default)]
    seccion: Option<String>,
    titulo: String,
    nombre_archivo: String,
    tipo_mime: String,
    tamano_bytes: u64,
    estado: String,
    clave_s3: String,
}

impl FilaMaterial {
    fn a_dominio(self) -> Resultado<Material> {
        let (categoria, _) =
            tipo_permitido(&self.tipo_mime).ok_or_else(|| ErrorDominio::NoDisponible(format!("tipo desconocido {}", self.tipo_mime)))?;
        Ok(Material {
            id: MaterialId(self.id),
            curso: CursoId(self.curso_id),
            modulo: self.modulo_id.map(ModuloId),
            leccion: self.leccion_id.map(LeccionId),
            seccion: self.seccion.as_deref().unwrap_or("material").parse().unwrap_or_default(),
            titulo: self.titulo,
            nombre_archivo: self.nombre_archivo,
            tipo_mime: self.tipo_mime,
            categoria,
            tamano_bytes: self.tamano_bytes,
            estado: self.estado.parse()?,
            clave: ClaveObjeto::parse(&self.clave_s3)?,
        })
    }
}

#[derive(Deserialize)]
struct FilaClave {
    clave_s3: String,
}

#[async_trait]
impl RepositorioMateriales for ClienteAmplify {
    async fn registrar(
        &self,
        ctx: &Contexto,
        curso: CursoId,
        ubicacion: UbicacionMaterial,
        n: &NuevoMaterial,
    ) -> Resultado<MaterialRegistrado> {
        let filas: Vec<FilaRegistro> = self
            .rpc(
                ctx,
                "registrar_material_en",
                json!({
                    "p_curso": curso.0,
                    "p_modulo": ubicacion.modulo().map(|m| m.0),
                    "p_leccion": ubicacion.leccion().map(|l| l.0),
                    "p_titulo": n.titulo,
                    "p_nombre_archivo": n.nombre_archivo,
                    "p_tipo_mime": n.tipo_mime,
                    "p_tamano_bytes": n.tamano_bytes,
                    "p_seccion": n.seccion.como_texto(),
                }),
            )
            .await?;
        let f = filas.into_iter().next().ok_or(ErrorDominio::NoDisponible("registrar_material sin filas".into()))?;
        Ok(MaterialRegistrado { id: MaterialId(f.material_id), clave: ClaveObjeto::parse(&f.clave_s3)? })
    }

    async fn de_curso(&self, ctx: &Contexto, curso: CursoId) -> Resultado<Vec<Material>> {
        let filas: Vec<FilaMaterial> = self
            .leer(
                ctx,
                "materiales",
                &[
                    ("select", COLUMNAS.into()),
                    ("curso_id", format!("eq.{curso}")),
                    ("order", "leccion_id.asc.nullsfirst,creado_en.asc".into()),
                ],
            )
            .await?;
        filas.into_iter().map(FilaMaterial::a_dominio).collect()
    }

    async fn uno(&self, ctx: &Contexto, id: MaterialId) -> Resultado<Material> {
        let filas: Vec<FilaMaterial> = self.leer(ctx, "materiales", &[("select", COLUMNAS.into()), ("id", format!("eq.{id}"))]).await?;
        // No visible = no existe o no tienes permiso: la misma respuesta.
        filas.into_iter().next().ok_or(ErrorDominio::NoEncontrado("material"))?.a_dominio()
    }

    async fn marcar_subido(&self, ctx: &Contexto, id: MaterialId, tamano_real: u64, tipo_real: &str) -> Resultado<EstadoMaterial> {
        let estado: String = self
            .rpc(ctx, "marcar_material_subido", json!({ "p_material": id.0, "p_tamano_real": tamano_real, "p_tipo_real": tipo_real }))
            .await?;
        estado.parse()
    }

    async fn reubicar(
        &self,
        ctx: &Contexto,
        id: MaterialId,
        ubicacion: UbicacionMaterial,
        seccion: dominio::materiales::SeccionMaterial,
    ) -> Resultado<()> {
        let _: serde_json::Value = self
            .rpc(
                ctx,
                "reubicar_material",
                json!({
                    "p_material": id.0,
                    "p_modulo": ubicacion.modulo().map(|m| m.0),
                    "p_leccion": ubicacion.leccion().map(|l| l.0),
                    "p_seccion": seccion.como_texto(),
                }),
            )
            .await?;
        Ok(())
    }

    async fn eliminar(&self, ctx: &Contexto, id: MaterialId) -> Resultado<ClaveObjeto> {
        let filas: Vec<FilaClave> = self.borrar(ctx, "materiales", &[("id", format!("eq.{id}")), ("select", "clave_s3".into())]).await?;
        let f = filas.into_iter().next().ok_or(ErrorDominio::NoEncontrado("material"))?;
        ClaveObjeto::parse(&f.clave_s3)
    }

    async fn abrir(&self, ctx: &Contexto, id: MaterialId) -> Resultado<String> {
        #[derive(serde::Deserialize)]
        struct Fila {
            marca: Option<String>,
        }
        let filas: Vec<Fila> = self.rpc(ctx, "abrir_material", json!({ "p_material": id.0 })).await?;
        Ok(filas.into_iter().next().and_then(|f| f.marca).unwrap_or_default())
    }

    async fn gestiono_curso(&self, ctx: &Contexto, curso: CursoId) -> Resultado<bool> {
        self.rpc(ctx, "gestiono_curso", json!({ "p_curso": curso.0 })).await
    }

    async fn aperturas(&self, ctx: &Contexto, curso: CursoId, dias: u32) -> Resultado<Vec<dominio::materiales::AperturasAlumno>> {
        #[derive(serde::Deserialize)]
        struct Fila {
            nombre: Option<String>,
            aperturas: i64,
            materiales_distintos: i64,
            ultima: String,
        }
        let filas: Vec<Fila> = self.rpc(ctx, "aperturas_del_curso", json!({ "p_curso": curso.0, "p_dias": dias })).await?;
        Ok(filas
            .into_iter()
            .map(|f| dominio::materiales::AperturasAlumno {
                nombre: f.nombre.unwrap_or_default(),
                aperturas: f.aperturas.max(0) as u64,
                materiales_distintos: f.materiales_distintos.max(0) as u64,
                ultima: f.ultima,
            })
            .collect())
    }
}

#[cfg(test)]
mod tests {
    use std::time::Duration;

    use serde_json::json;
    use url::Url;
    use wiremock::matchers::{body_partial_json, header, method, path, query_param};
    use wiremock::{Mock, MockServer, ResponseTemplate};

    use aplicacion::puertos::RepositorioMateriales;
    use aplicacion::Contexto;
    use dominio::identidad::TokenAcceso;
    use dominio::ids::*;
    use dominio::materiales::{EstadoMaterial, NuevoMaterial};
    use dominio::{ErrorDominio, ReglaIncumplida};

    use crate::{ClienteAmplify, ConfigAmplify};

    const U: &str = "00000000-0000-0000-0000-000000000001";

    async fn cliente(s: &MockServer) -> ClienteAmplify {
        ClienteAmplify::nuevo(ConfigAmplify {
            backend_url: Url::parse(&format!("{}/", s.uri())).unwrap(),
            clave_publica: "hpk_v1.local".into(),
            origen_app: None,
            tiempo_maximo: Duration::from_secs(5),
        })
        .unwrap()
    }
    fn ctx() -> Contexto {
        Contexto::con_token(TokenAcceso::parse("jwt-docente").unwrap())
    }

    #[tokio::test]
    async fn registrar_usa_la_clave_que_decide_la_base() {
        let s = MockServer::start().await;
        Mock::given(method("POST"))
            .and(path("/rest/rpc/registrar_material_en"))
            .and(header("authorization", "Bearer jwt-docente"))
            .and(body_partial_json(json!({ "p_tipo_mime": "application/pdf", "p_tamano_bytes": 2048 })))
            .respond_with(ResponseTemplate::new(200).set_body_json(json!([
                {"material_id": U, "clave_s3": format!("t/{U}/c/{U}/{U}.pdf"), "categoria": "documento"}
            ])))
            .mount(&s)
            .await;
        let n = NuevoMaterial::parse("Guía", "guia.pdf", "application/pdf", 2048).unwrap();
        let r = cliente(&s)
            .await
            .registrar(&ctx(), CursoId(uuid::Uuid::nil()), dominio::materiales::UbicacionMaterial::Curso, &n)
            .await
            .unwrap();
        assert!(r.clave.as_str().ends_with(".pdf"));
    }

    #[tokio::test]
    async fn una_clave_rara_de_la_base_no_se_acepta() {
        let s = MockServer::start().await;
        Mock::given(method("POST"))
            .and(path("/rest/rpc/registrar_material_en"))
            .respond_with(ResponseTemplate::new(200).set_body_json(json!([
                {"material_id": U, "clave_s3": "../../otra-academia/secreto.pdf", "categoria": "documento"}
            ])))
            .mount(&s)
            .await;
        let n = NuevoMaterial::parse("Guía", "guia.pdf", "application/pdf", 2048).unwrap();
        let r = cliente(&s).await.registrar(&ctx(), CursoId(uuid::Uuid::nil()), dominio::materiales::UbicacionMaterial::Curso, &n).await;
        assert!(matches!(r, Err(ErrorDominio::NoDisponible(_))));
    }

    #[tokio::test]
    async fn cuota_excedida_llega_como_regla() {
        let s = MockServer::start().await;
        Mock::given(method("POST"))
            .and(path("/rest/rpc/registrar_material_en"))
            .respond_with(ResponseTemplate::new(400).set_body_json(json!({"code": "P0001", "message": "CUOTA_EXCEDIDA"})))
            .mount(&s)
            .await;
        let n = NuevoMaterial::parse("Guía", "guia.pdf", "application/pdf", 2048).unwrap();
        let r = cliente(&s).await.registrar(&ctx(), CursoId(uuid::Uuid::nil()), dominio::materiales::UbicacionMaterial::Curso, &n).await;
        assert_eq!(r, Err(ErrorDominio::Regla(ReglaIncumplida::CuotaExcedida)));
    }

    #[tokio::test]
    async fn material_que_no_veo_es_no_encontrado_y_marcar_devuelve_estado() {
        let s = MockServer::start().await;
        Mock::given(method("GET"))
            .and(path("/rest/materiales"))
            .and(query_param("id", format!("eq.{U}")))
            .respond_with(ResponseTemplate::new(200).set_body_json(json!([])))
            .mount(&s)
            .await;
        Mock::given(method("POST"))
            .and(path("/rest/rpc/marcar_material_subido"))
            .respond_with(ResponseTemplate::new(200).set_body_json(json!("listo")))
            .mount(&s)
            .await;
        let c = cliente(&s).await;
        let id = MaterialId(U.parse().unwrap());
        assert_eq!(c.uno(&ctx(), id).await, Err(ErrorDominio::NoEncontrado("material")));
        assert_eq!(c.marcar_subido(&ctx(), id, 10, "application/pdf").await, Ok(EstadoMaterial::Listo));
    }
}
