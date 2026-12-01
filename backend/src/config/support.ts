/**
 * Datos de contacto del soporte técnico. Se pueden cambiar en backend/.env
 * (SOPORTE_CORREO, SOPORTE_TELEFONO, SOPORTE_RESPONSABLE) sin recompilar.
 */
export function supportContact() {
  const telefono = (process.env.SOPORTE_TELEFONO || '71936088').replace(/\D/g, '');
  return {
    responsable: process.env.SOPORTE_RESPONSABLE?.trim() || 'Roger Tumiri Quispe',
    correo: process.env.SOPORTE_CORREO?.trim() || 'rogertumiri8@gmail.com',
    telefono,
    // Bolivia: los celulares de 8 dígitos se marcan con el código 591.
    whatsapp: telefono.length === 8 ? '591' + telefono : telefono,
  };
}
