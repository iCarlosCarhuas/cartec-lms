//! Casos de uso de materiales: preparar la subida, completarla,
//! listar, dar un enlace de descarga y borrar.
//!
//! Orden importante en cada caso: PRIMERO la base (que revisa permisos
//! con RLS), DESPUÉS S3. Así nunca se firma una URL para alguien que la
//! base no autorizó.

use async_trait::async_trait;

use dominio::ids::{CursoId, LeccionId, MaterialId};
use dominio::materiales::*;
use dominio::{ErrorDominio, ReglaIncumplida, Resultado};

use crate::casos_de_uso::Lms;
use crate::puertos::{AlmacenArchivos, Contexto, InfoObjeto};

/// Vida de las URL de subida: suficiente para un archivo grande con
/// internet lento; las partes que falten se piden de nuevo.
const VIDA_SUBIDA_SEG: u64 = 3600;

#[derive(Debug, Clone, PartialEq)]
pub struct EnlaceMaterial {
    pub url: String,
    pub expira_en_seg: u64,
    pub material: Material,
    /// Nombre y correo de quien abre: la app lo dibuja encima del video o
    /// documento. No impide una captura, pero la delata.
    pub marca_agua: String,
}

impl Lms {
    #[allow(clippy::too_many_arguments)] // campos del formulario
    pub async fn preparar_subida(
        &self,
        ctx: &Contexto,
        curso: CursoId,
        leccion: Option<LeccionId>,
        titulo: &str,
        nombre_archivo: &str,
        tipo_mime: &str,
        tamano_bytes: u64,
    ) -> Resultado<(MaterialId, PlanSubida)> {
        ctx.requiere_sesion()?;
        let nuevo = NuevoMaterial::parse(titulo, nombre_archivo, tipo_mime, tamano_bytes)?;
        // 1. La base revisa permiso, tipo, tamaño y cuota, y decide la clave.
        let reg = self.materiales.registrar(ctx, curso, leccion, &nuevo).await?;
        // 2. Recién ahora se firma (si S3 falla, se borra la fila).
        let plan = match self.firmar_plan(&reg.clave, &nuevo).await {
            Ok(p) => p,
            Err(e) => {
                let _ = self.materiales.eliminar(ctx, reg.id).await;
                return Err(e);
            }
        };
        tracing::info!(categoria = nuevo.categoria.como_texto(), partes = nuevo.total_partes(), "subida preparada");
        Ok((reg.id, plan))
    }

    async fn firmar_plan(&self, clave: &ClaveObjeto, nuevo: &NuevoMaterial) -> Resultado<PlanSubida> {
        if !nuevo.en_partes() {
            let url = self.almacen.url_subida(clave, &nuevo.tipo_mime, nuevo.tamano_bytes, VIDA_SUBIDA_SEG).await?;
            return Ok(PlanSubida::Simple { url });
        }
        let upload_id = self.almacen.iniciar_partes(clave, &nuevo.tipo_mime).await?;
        let total = nuevo.total_partes();
        let primeras: Vec<u32> = (1..=total.min(PARTES_POR_LOTE)).collect();
        let urls = self.almacen.urls_partes(clave, &upload_id, &primeras, VIDA_SUBIDA_SEG).await?;
        Ok(PlanSubida::Multiparte { upload_id, tamano_parte: TAMANO_PARTE, total_partes: total, urls })
    }

    /// Material todavía pendiente que yo gestiono (la RLS esconde los
    /// pendientes a los alumnos, así que verlo ya prueba el permiso).
    async fn pendiente_mio(&self, ctx: &Contexto, id: MaterialId) -> Resultado<Material> {
        ctx.requiere_sesion()?;
        let m = self.materiales.uno(ctx, id).await?;
        if m.estado != EstadoMaterial::Pendiente {
            return Err(ErrorDominio::Conflicto("este material ya no está esperando una subida".into()));
        }
        Ok(m)
    }

    pub async fn urls_de_partes(&self, ctx: &Contexto, id: MaterialId, upload_id: &str, numeros: &[u32]) -> Resultado<Vec<(u32, String)>> {
        let m = self.pendiente_mio(ctx, id).await?;
        let total = total_partes(m.tamano_bytes);
        if numeros.is_empty() || numeros.len() > PARTES_POR_LOTE as usize || numeros.iter().any(|n| *n == 0 || *n > total) {
            return Err(ErrorDominio::validacion("números de parte fuera de rango"));
        }
        self.almacen.urls_partes(&m.clave, upload_id, numeros, VIDA_SUBIDA_SEG).await
    }

    /// Cierra la subida y la COMPRUEBA en S3: tamaño y tipo reales deben
    /// coincidir con lo declarado. Si no, el objeto se borra.
    pub async fn completar_subida(
        &self,
        ctx: &Contexto,
        id: MaterialId,
        upload_id: Option<&str>,
        partes: Vec<ParteSubida>,
    ) -> Resultado<EstadoMaterial> {
        let m = self.pendiente_mio(ctx, id).await?;
        if let Some(up) = upload_id {
            let mut partes = partes;
            partes.sort_by_key(|p| p.numero);
            let esperadas = total_partes(m.tamano_bytes);
            let completas = partes.len() as u32 == esperadas && partes.iter().enumerate().all(|(i, p)| p.numero == i as u32 + 1);
            if !completas {
                return Err(ErrorDominio::Regla(ReglaIncumplida::SubidaIncompleta));
            }
            self.almacen.completar_partes(&m.clave, up, &partes).await?;
        }
        let Some(InfoObjeto { tamano_bytes, tipo_mime }) = self.almacen.info(&m.clave).await? else {
            return Err(ErrorDominio::Regla(ReglaIncumplida::SubidaIncompleta));
        };
        let estado = self.materiales.marcar_subido(ctx, id, tamano_bytes, &tipo_mime).await?;
        if estado == EstadoMaterial::Error {
            tracing::warn!(declarado = m.tamano_bytes, real = tamano_bytes, "el archivo subido no coincide con lo declarado");
            let _ = self.almacen.eliminar(&m.clave).await;
            return Err(ErrorDominio::Regla(ReglaIncumplida::SubidaIncompleta));
        }
        Ok(estado)
    }

    pub async fn cancelar_subida(&self, ctx: &Contexto, id: MaterialId, upload_id: Option<&str>) -> Resultado<()> {
        let m = self.pendiente_mio(ctx, id).await?;
        if let Some(up) = upload_id {
            let _ = self.almacen.abortar_partes(&m.clave, up).await;
        }
        self.materiales.eliminar(ctx, id).await?;
        let _ = self.almacen.eliminar(&m.clave).await;
        Ok(())
    }

    pub async fn materiales_curso(&self, ctx: &Contexto, curso: CursoId) -> Resultado<Vec<Material>> {
        ctx.requiere_sesion()?;
        self.materiales.de_curso(ctx, curso).await
    }

    /// Enlace firmado y de vida corta. La base decide si puedes verlo
    /// (alumno inscrito y material listo, o quien gestiona el curso).
    pub async fn enlace_material(&self, ctx: &Contexto, id: MaterialId) -> Resultado<EnlaceMaterial> {
        ctx.requiere_sesion()?;
        let m = self.materiales.uno(ctx, id).await?;
        if m.estado != EstadoMaterial::Listo {
            return Err(ErrorDominio::Conflicto("el material todavía no está listo".into()));
        }
        // Primero la base: registra la apertura, aplica el tope y da la
        // marca de agua. Sin su sí no se firma ningún enlace.
        let marca_agua = self.materiales.abrir(ctx, id).await?;
        let vida = vida_enlace_seg(m.categoria);
        let url = self.almacen.url_descarga(&m.clave, vida).await?;
        Ok(EnlaceMaterial { url, expira_en_seg: vida, material: m, marca_agua })
    }

    pub async fn aperturas_de_curso(
        &self,
        ctx: &Contexto,
        curso: CursoId,
        dias: u32,
    ) -> Resultado<Vec<dominio::materiales::AperturasAlumno>> {
        ctx.requiere_sesion()?;
        self.materiales.aperturas(ctx, curso, dias.clamp(1, 90)).await
    }

    pub async fn eliminar_material(&self, ctx: &Contexto, id: MaterialId) -> Resultado<()> {
        ctx.requiere_sesion()?;
        let clave = self.materiales.eliminar(ctx, id).await?;
        if let Err(e) = self.almacen.eliminar(&clave).await {
            // La fila ya no existe: nadie puede pedir este archivo. Queda
            // en el log para borrarlo a mano si S3 falló justo ahora.
            tracing::warn!(error = %e, clave = %clave, "no se pudo borrar el objeto de S3");
        }
        Ok(())
    }
}

/// Almacén para cuando el bucket aún no está configurado: la API
/// arranca igual y estas rutas responden "no disponible".
pub struct AlmacenNoConfigurado;

fn no_configurado<T>() -> Resultado<T> {
    // Un aviso claro para el docente, no un "el servicio no responde".
    Err(ErrorDominio::Regla(dominio::ReglaIncumplida::AlmacenNoActivado))
}

#[async_trait]
impl AlmacenArchivos for AlmacenNoConfigurado {
    async fn url_subida(&self, _: &ClaveObjeto, _: &str, _: u64, _: u64) -> Resultado<String> {
        no_configurado()
    }
    async fn iniciar_partes(&self, _: &ClaveObjeto, _: &str) -> Resultado<String> {
        no_configurado()
    }
    async fn urls_partes(&self, _: &ClaveObjeto, _: &str, _: &[u32], _: u64) -> Resultado<Vec<(u32, String)>> {
        no_configurado()
    }
    async fn completar_partes(&self, _: &ClaveObjeto, _: &str, _: &[ParteSubida]) -> Resultado<()> {
        no_configurado()
    }
    async fn abortar_partes(&self, _: &ClaveObjeto, _: &str) -> Resultado<()> {
        no_configurado()
    }
    async fn info(&self, _: &ClaveObjeto) -> Resultado<Option<InfoObjeto>> {
        no_configurado()
    }
    async fn url_descarga(&self, _: &ClaveObjeto, _: u64) -> Resultado<String> {
        no_configurado()
    }
    async fn eliminar(&self, _: &ClaveObjeto) -> Resultado<()> {
        no_configurado()
    }
}
