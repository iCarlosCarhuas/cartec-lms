//! Casos de uso de materiales: preparar la subida, completarla,
//! listar, dar un enlace de descarga y borrar.
//!
//! Orden importante en cada caso: PRIMERO la base (que revisa permisos
//! con RLS), DESPUÉS S3. Así nunca se firma una URL para alguien que la
//! base no autorizó.

use async_trait::async_trait;

use dominio::ids::{CursoId, MaterialId};
use dominio::materiales::*;
use dominio::{ErrorDominio, ReglaIncumplida, Resultado};

use crate::casos_de_uso::Lms;
use crate::puertos::{AlmacenArchivos, Contexto, InfoObjeto};

/// Vida de las URL de subida: suficiente para un archivo grande con
/// internet lento; las partes que falten se piden de nuevo.
const VIDA_SUBIDA_SEG: u64 = 3600;

/// Vida de los mosaicos de un PDF y del pase del video (HLS).
const VIDA_MOSAICOS_SEG: u64 = 10 * 60;
const VIDA_PASE_HLS_SEG: u64 = 2 * 3600;

/// Cómo se muestra un material a quien lo abre.
#[derive(Debug, Clone, PartialEq)]
pub enum VistaMaterial {
    /// El archivo tal cual (tipos que no se convierten, o quien gestiona el
    /// curso mientras se prepara, o si la conversión falló).
    Original { url: String, expira_en_seg: u64 },
    /// PDF convertido en imágenes por página: el PDF nunca llega.
    Paginas(Vec<PaginaFirmada>),
    /// Video en HLS cifrado: la app arma la URL del playlist con este pase.
    Hls { pase: String, expira_en_seg: u64 },
    /// Se está convirtiendo: el alumno espera unos minutos.
    Preparando,
}

#[derive(Debug, Clone, PartialEq)]
pub struct PaginaFirmada {
    pub ancho: u32,
    pub alto: u32,
    pub mosaicos: Vec<MosaicoFirmado>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct MosaicoFirmado {
    pub url: String,
    pub x: u32,
    pub y: u32,
    pub ancho: u32,
    pub alto: u32,
}

#[derive(Debug, Clone, PartialEq)]
pub struct EnlaceMaterial {
    pub vista: VistaMaterial,
    pub material: Material,
    /// Nombre y correo de quien abre: la app lo dibuja encima del video o
    /// documento. No impide una captura, pero la delata.
    pub marca_agua: String,
    /// Solo para quien gestiona el curso: descargar el original.
    pub original: Option<String>,
    /// Solo para quien gestiona el curso: por qué no se pudo proteger.
    pub aviso: Option<String>,
}

fn ahora() -> u64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0)
}

/// ¿Este material tiene versión protegida? PDF → páginas, MP4 → HLS.
fn convertible(m: &Material) -> bool {
    matches!((m.categoria, m.clave.extension()), (Categoria::Documento, "pdf" | "docx" | "pptx" | "xlsx") | (Categoria::Video, "mp4"))
}

/// Lee el manifest.json que escribe el convertidor (functions/convertidor).
pub(crate) fn leer_manifest(bytes: Option<&[u8]>, carpeta: &str) -> Derivado {
    let Some(b) = bytes else { return Derivado::Ninguno };
    let Ok(v) = serde_json::from_slice::<serde_json::Value>(b) else { return Derivado::Error("manifest ilegible".into()) };
    let texto = |k: &str| v.get(k).and_then(|x| x.as_str()).unwrap_or_default().to_owned();
    let num = |x: &serde_json::Value, k: &str| x.get(k).and_then(|n| n.as_u64()).unwrap_or(0) as u32;
    match (texto("estado").as_str(), texto("tipo").as_str()) {
        ("preparando", _) => Derivado::Preparando,
        ("error", _) => Derivado::Error(texto("motivo")),
        ("listo", "paginas") => {
            let mut paginas = vec![];
            for p in v.get("paginas").and_then(|p| p.as_array()).into_iter().flatten() {
                let mut mosaicos = vec![];
                for m in p.get("mosaicos").and_then(|m| m.as_array()).into_iter().flatten() {
                    let clave = m.get("clave").and_then(|c| c.as_str()).unwrap_or_default();
                    // Solo claves dentro de SU carpeta de derivados.
                    if !clave.starts_with(carpeta) || clave.contains("..") {
                        return Derivado::Error("manifest con una clave ajena".into());
                    }
                    mosaicos.push(Mosaico {
                        clave: clave.to_owned(),
                        x: num(m, "x"),
                        y: num(m, "y"),
                        ancho: num(m, "ancho"),
                        alto: num(m, "alto"),
                    });
                }
                paginas.push(PaginaDerivada { ancho: num(p, "ancho"), alto: num(p, "alto"), mosaicos });
            }
            if paginas.is_empty() {
                Derivado::Error("el PDF no tiene páginas".into())
            } else {
                Derivado::Paginas(paginas)
            }
        }
        ("listo", "hls") => Derivado::Hls { playlist: format!("{carpeta}hls/video.m3u8") },
        _ => Derivado::Error("manifest desconocido".into()),
    }
}

/// El pase va en URL (playlist y llave): sin "=" ni ";" sueltos.
pub fn pase_en_url(pase: &str) -> String {
    pase.replace('=', "%3D").replace(';', "%3B")
}

/// El pase del video dice qué material y de qué academia (ids validados).
fn texto_pase(academia: &str, material: &str) -> String {
    format!("m={material};t={academia}")
}

fn es_uuid(x: &str) -> bool {
    x.len() == 36 && x.chars().all(|c| c.is_ascii_hexdigit() || c == '-')
}

/// Cambia los trozos por URL de CloudFront firmadas (una firma con comodín
/// para toda la carpeta) y la llave por nuestra ruta con el pase.
pub(crate) fn reescribir_playlist(playlist: &str, base: &str, query: &str, pase: &str) -> Resultado<String> {
    let mut salida = String::with_capacity(playlist.len() * 2);
    for linea in playlist.lines() {
        let l = linea.trim();
        if l.starts_with("#EXT-X-KEY") {
            if !l.contains("URI=\"llave\"") {
                return Err(ErrorDominio::NoDisponible("playlist con una llave inesperada".into()));
            }
            salida.push_str(&l.replace("URI=\"llave\"", &format!("URI=\"llave?pase={}\"", pase_en_url(pase))));
        } else if l.is_empty() || l.starts_with('#') {
            salida.push_str(l);
        } else {
            let ok = l.len() == 9 && l.starts_with('t') && l.ends_with(".ts") && l[1..6].bytes().all(|b| b.is_ascii_digit());
            if !ok {
                return Err(ErrorDominio::NoDisponible("playlist con un trozo inesperado".into()));
            }
            salida.push_str(&format!("{base}{l}?{query}"));
        }
        salida.push('\n');
    }
    Ok(salida)
}

impl Lms {
    pub async fn reubicar_material(
        &self,
        ctx: &Contexto,
        id: MaterialId,
        ubicacion: UbicacionMaterial,
        seccion: dominio::materiales::SeccionMaterial,
    ) -> Resultado<()> {
        ctx.requiere_sesion()?;
        self.materiales.reubicar(ctx, id, ubicacion, seccion).await
    }

    #[allow(clippy::too_many_arguments)] // campos del formulario
    pub async fn preparar_subida(
        &self,
        ctx: &Contexto,
        curso: CursoId,
        ubicacion: UbicacionMaterial,
        titulo: &str,
        nombre_archivo: &str,
        tipo_mime: &str,
        tamano_bytes: u64,
        seccion: dominio::materiales::SeccionMaterial,
    ) -> Resultado<(MaterialId, PlanSubida)> {
        ctx.requiere_sesion()?;
        let mut nuevo = NuevoMaterial::parse(titulo, nombre_archivo, tipo_mime, tamano_bytes)?;
        nuevo.seccion = seccion;
        // 1. La base revisa permiso, tipo, tamaño y cuota, y decide la clave.
        let reg = self.materiales.registrar(ctx, curso, ubicacion, &nuevo).await?;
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
    ///
    /// Un PDF o un MP4 ya convertidos NUNCA devuelven el original al
    /// alumno: páginas en imágenes o video HLS cifrado. Quien gestiona el
    /// curso ve lo mismo y además puede bajar el original.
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
        let original = || async { self.almacen.url_descarga(&m.clave, vida).await };
        if !convertible(&m) {
            let url = original().await?;
            return Ok(EnlaceMaterial {
                vista: VistaMaterial::Original { url, expira_en_seg: vida },
                material: m,
                marca_agua,
                original: None,
                aviso: None,
            });
        }
        let gestiona = self.materiales.gestiono_curso(ctx, m.curso).await.unwrap_or(false);
        let carpeta = m.clave.carpeta_derivados();
        let manifest = self.almacen.leer(&format!("{carpeta}manifest.json")).await?;
        let (vista, aviso) = match leer_manifest(manifest.as_deref(), &carpeta) {
            Derivado::Paginas(paginas) => {
                let vence = ahora() + VIDA_MOSAICOS_SEG;
                let mut firmadas = Vec::with_capacity(paginas.len());
                for p in paginas {
                    let mut mosaicos = Vec::with_capacity(p.mosaicos.len());
                    for t in p.mosaicos {
                        mosaicos.push(MosaicoFirmado {
                            url: self.almacen.url_derivado(&t.clave, vence)?,
                            x: t.x,
                            y: t.y,
                            ancho: t.ancho,
                            alto: t.alto,
                        });
                    }
                    firmadas.push(PaginaFirmada { ancho: p.ancho, alto: p.alto, mosaicos });
                }
                (VistaMaterial::Paginas(firmadas), None)
            }
            Derivado::Hls { .. } => {
                let pase = self.almacen.firmar_pase(&texto_pase(m.clave.academia(), m.clave.material()), ahora() + VIDA_PASE_HLS_SEG)?;
                (VistaMaterial::Hls { pase, expira_en_seg: VIDA_PASE_HLS_SEG }, None)
            }
            Derivado::Ninguno | Derivado::Preparando if !gestiona => (VistaMaterial::Preparando, None),
            Derivado::Ninguno | Derivado::Preparando => (
                VistaMaterial::Original { url: original().await?, expira_en_seg: vida },
                Some("Se está preparando la versión protegida; los alumnos la verán en unos minutos.".to_owned()),
            ),
            // Falló la conversión: el alumno ve el original (con marca de
            // agua) como antes, y quien gestiona sabe por qué.
            Derivado::Error(motivo) => (
                VistaMaterial::Original { url: original().await?, expira_en_seg: vida },
                Some(format!("No se pudo proteger este archivo ({motivo}). Los alumnos ven el original.")),
            ),
        };
        let (original, aviso) = if gestiona {
            let url = match &vista {
                VistaMaterial::Original { url, .. } => url.clone(),
                _ => original().await?,
            };
            (Some(url), aviso)
        } else {
            (None, None)
        };
        Ok(EnlaceMaterial { vista, material: m, marca_agua, original, aviso })
    }

    /// Playlist HLS para el reproductor. Sin sesión: la autoriza el pase
    /// firmado que entregó `enlace_material` (vence en 2 h).
    pub async fn playlist_hls(&self, material: &str, pase: &str) -> Resultado<String> {
        let (academia, id) = self.validar_pase(material, pase)?;
        let carpeta = derivados(&academia, &id);
        let playlist = self.almacen.leer(&format!("{carpeta}hls/video.m3u8")).await?.ok_or(ErrorDominio::NoEncontrado("video"))?;
        let texto = String::from_utf8(playlist).map_err(|_| ErrorDominio::NoDisponible("playlist no es texto".into()))?;
        let (base, query) = self.almacen.firmar_carpeta(&format!("{carpeta}hls/"), ahora() + VIDA_PASE_HLS_SEG)?;
        reescribir_playlist(&texto, &base, &query, pase)
    }

    /// Llave AES-128 del video, solo con un pase vigente de ese material.
    pub async fn llave_hls(&self, material: &str, pase: &str) -> Resultado<Vec<u8>> {
        let (academia, id) = self.validar_pase(material, pase)?;
        let llave = self.almacen.leer(&llave_video(&academia, &id)).await?.ok_or(ErrorDominio::NoEncontrado("video"))?;
        if llave.len() != 16 {
            return Err(ErrorDominio::NoDisponible("llave de video con tamaño inesperado".into()));
        }
        Ok(llave)
    }

    fn validar_pase(&self, material: &str, pase: &str) -> Resultado<(String, String)> {
        let texto = self.almacen.leer_pase(pase).ok_or(ErrorDominio::SinSesion)?;
        let (m, t) = texto.strip_prefix("m=").and_then(|r| r.split_once(";t=")).ok_or(ErrorDominio::SinSesion)?;
        if m != material || !es_uuid(m) || !es_uuid(t) {
            return Err(ErrorDominio::SinSesion);
        }
        Ok((t.to_owned(), m.to_owned()))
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
        // Lo derivado (mosaicos, HLS, llave) se va con el original.
        for r in
            [self.almacen.eliminar_carpeta(&clave.carpeta_derivados()).await, self.almacen.eliminar_derivado(&clave.llave_video()).await]
        {
            if let Err(e) = r {
                tracing::warn!(error = %e, clave = %clave, "no se pudo borrar lo derivado");
            }
        }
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

#[cfg(test)]
mod pruebas_derivados {
    use super::*;

    const C: &str = "t/00000000-0000-0000-0000-000000000001/d/00000000-0000-0000-0000-000000000002/";

    #[test]
    fn manifest_de_paginas_solo_con_claves_propias() {
        let bueno = format!(
            r#"{{"estado":"listo","tipo":"paginas","paginas":[{{"ancho":1400,"alto":1980,"mosaicos":[{{"clave":"{C}pag/p0001-00-ab.jpg","x":0,"y":0,"ancho":700,"alto":990}}]}}]}}"#
        );
        let Derivado::Paginas(p) = leer_manifest(Some(bueno.as_bytes()), C) else { panic!("páginas") };
        assert_eq!(p[0].mosaicos[0].ancho, 700);
        let ajeno = bueno.replace(&format!("{C}pag"), "t/otra/d/x/pag");
        assert!(matches!(leer_manifest(Some(ajeno.as_bytes()), C), Derivado::Error(_)), "no firma claves de otra carpeta");
        assert_eq!(leer_manifest(None, C), Derivado::Ninguno);
        assert_eq!(leer_manifest(Some(br#"{"estado":"preparando"}"#), C), Derivado::Preparando);
    }

    #[test]
    fn playlist_con_trozos_firmados_y_llave_con_pase() {
        let original = "#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-KEY:METHOD=AES-128,URI=\"llave\",IV=0xabc\n#EXTINF:6.0,\nt00000.ts\n#EXTINF:2.0,\nt00001.ts\n#EXT-X-ENDLIST\n";
        let r = reescribir_playlist(original, "https://cf/x/hls/", "Policy=P&Signature=S", "m=a;t=b.9.F").unwrap();
        assert!(r.contains("URI=\"llave?pase=m%3Da%3Bt%3Db.9.F\""));
        assert!(r.contains("https://cf/x/hls/t00000.ts?Policy=P&Signature=S"));
        assert!(reescribir_playlist("#EXTM3U\nhttps://malo/x.ts\n", "b", "q", "p").is_err(), "solo trozos propios");
        assert!(reescribir_playlist("#EXT-X-KEY:METHOD=AES-128,URI=\"https://otro\"\n", "b", "q", "p").is_err());
    }
}
