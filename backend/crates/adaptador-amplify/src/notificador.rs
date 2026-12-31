use async_trait::async_trait;

use aplicacion::puertos::Notificador;
use dominio::certificado::CodigoCertificado;
use dominio::Resultado;

/// Adaptador mínimo: deja constancia en el log (CloudWatch en Lambda).
/// Para enviar correos de verdad, crea otro adaptador (p. ej. con Amazon
/// SES) que implemente el mismo trait y cámbialo en `api::main`.
pub struct NotificadorRegistro;

#[async_trait]
impl Notificador for NotificadorRegistro {
    async fn certificado_emitido(&self, codigo: &CodigoCertificado, evaluacion: &str) -> Resultado<()> {
        tracing::info!(codigo = codigo.as_str(), evaluacion, "certificado emitido");
        Ok(())
    }
}
