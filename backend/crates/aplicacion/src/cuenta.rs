//! Mi perfil y Ajustes: datos propios, foto, preferencias, contraseña y
//! sesiones abiertas. Cada quien toca solo lo suyo (la base lo asegura con
//! `auth.uid()`; Auth, con la cookie de la sesión).

use dominio::identidad::{Contrasena, Sesion, SesionAbierta, TokenSesion};
use dominio::institucion::Slug;
use dominio::{ErrorDominio, ReglaIncumplida, Resultado};
use serde_json::{json, Value};

use crate::casos_de_uso::Lms;
use crate::puertos::{Contexto, OpCuenta};

/// La foto llega como data URL (JPEG, PNG o WebP) ya achicada en el
/// teléfono o el navegador. Tope: ~90 KB de imagen.
pub const FOTO_MAX_CARACTERES: usize = 120_000;

fn foto_valida(foto: &str) -> bool {
    let Some(resto) =
        ["data:image/jpeg;base64,", "data:image/png;base64,", "data:image/webp;base64,"].iter().find_map(|p| foto.strip_prefix(p))
    else {
        return false;
    };
    foto.len() <= FOTO_MAX_CARACTERES
        && !resto.is_empty()
        && resto.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'+' || b == b'/' || b == b'=')
}

impl Lms {
    async fn op_cuenta(&self, ctx: &Contexto, op: OpCuenta, args: Value) -> Resultado<Value> {
        ctx.requiere_sesion()?;
        self.cuenta.llamar(ctx, op, args).await
    }

    pub async fn mi_perfil(&self, ctx: &Contexto, slug: &str) -> Resultado<Value> {
        let t = self.catalogo.institucion(&Slug::parse(slug)?).await?.id.0;
        self.op_cuenta(ctx, OpCuenta::MiPerfil, json!({ "p_tenant": t })).await
    }

    pub async fn guardar_mi_perfil(&self, ctx: &Contexto, nombre: &str, telefono: Option<&str>) -> Resultado<()> {
        let n = nombre.trim();
        if !(2..=120).contains(&n.chars().count()) {
            return Err(ErrorDominio::Regla(ReglaIncumplida::NombreInvalido));
        }
        let tel = telefono.map(str::trim).filter(|t| !t.is_empty());
        if let Some(t) = tel {
            let digitos = t.chars().filter(char::is_ascii_digit).count();
            let forma_ok = t.chars().enumerate().all(|(i, c)| c.is_ascii_digit() || c == ' ' || (c == '+' && i == 0));
            if !forma_ok || !(6..=20).contains(&digitos) || t.len() > 20 {
                return Err(ErrorDominio::Regla(ReglaIncumplida::TelefonoInvalido));
            }
        }
        self.op_cuenta(ctx, OpCuenta::GuardarPerfil, json!({ "p_nombre": n, "p_telefono": tel })).await.map(|_| ())
    }

    pub async fn guardar_mi_foto(&self, ctx: &Contexto, foto: Option<&str>) -> Resultado<()> {
        if let Some(f) = foto {
            if !foto_valida(f) {
                return Err(ErrorDominio::Regla(ReglaIncumplida::FotoInvalida));
            }
        }
        self.op_cuenta(ctx, OpCuenta::GuardarFoto, json!({ "p_foto": foto })).await.map(|_| ())
    }

    pub async fn guardar_preferencias(&self, ctx: &Contexto, preferencias: &Value) -> Resultado<Value> {
        let Some(mapa) = preferencias.as_object() else {
            return Err(ErrorDominio::Regla(ReglaIncumplida::PreferenciaInvalida));
        };
        for (k, v) in mapa {
            let ok = match k.as_str() {
                "tema" => matches!(v.as_str(), Some("sistema" | "claro" | "oscuro")),
                "idioma" => v.as_str() == Some("es"),
                "avisos_acceso" | "avisos_clases" => v.is_boolean(),
                _ => false,
            };
            if !ok {
                return Err(ErrorDominio::Regla(ReglaIncumplida::PreferenciaInvalida));
            }
        }
        self.op_cuenta(ctx, OpCuenta::GuardarPreferencias, json!({ "p_preferencias": preferencias })).await
    }

    pub async fn cambiar_contrasena(&self, sesion: &str, actual: &str, nueva: &str, cerrar_otras: bool) -> Resultado<Option<Sesion>> {
        let actual = Contrasena::parse(actual).map_err(|_| ErrorDominio::CredencialesInvalidas)?;
        let nueva = Contrasena::parse(nueva)?;
        if actual.revelar() == nueva.revelar() {
            return Err(ErrorDominio::validacion("la contraseña nueva debe ser distinta de la actual"));
        }
        let r = self.identidad.cambiar_contrasena(&TokenSesion::parse(sesion)?, &actual, &nueva, cerrar_otras).await?;
        tracing::info!(cerrar_otras, "contraseña cambiada");
        Ok(r)
    }

    pub async fn sesiones(&self, sesion: &str) -> Resultado<Vec<SesionAbierta>> {
        let mut v = self.identidad.sesiones(&TokenSesion::parse(sesion)?).await?;
        // La actual primero; luego la usada más recientemente.
        v.sort_by(|a, b| b.actual.cmp(&a.actual).then(b.ultima.cmp(&a.ultima)));
        Ok(v)
    }

    pub async fn cerrar_sesion(&self, sesion: &str, id: &str) -> Resultado<()> {
        let id = id.trim();
        if id.is_empty() || id.len() > 100 || !id.chars().all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_') {
            return Err(ErrorDominio::validacion("sesión desconocida"));
        }
        self.identidad.cerrar_sesion(&TokenSesion::parse(sesion)?, id).await
    }

    pub async fn cerrar_otras_sesiones(&self, sesion: &str) -> Resultado<()> {
        self.identidad.cerrar_otras_sesiones(&TokenSesion::parse(sesion)?).await
    }
}

#[cfg(test)]
mod tests {
    use super::foto_valida;

    #[test]
    fn solo_fotos_pequenas_en_base64() {
        assert!(foto_valida("data:image/png;base64,iVBORw0KGgo="));
        assert!(!foto_valida("data:image/svg+xml;base64,PHN2Zz4="));
        assert!(!foto_valida("https://x/y.png"));
        assert!(!foto_valida("data:image/png;base64,<script>"));
        assert!(!foto_valida(&format!("data:image/png;base64,{}", "A".repeat(130_000))));
    }
}
