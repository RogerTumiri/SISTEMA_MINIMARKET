import { AppError } from '@shared/utils/AppError';

/** Stored in configuracion_negocio, whose repository is scoped by branch/RLS. */
export function receiptProfile(config: Record<string, string>) {
  const paper = config.recibo_papel || '80mm';
  const marginMm = Number(config.recibo_margen_mm ?? '3');
  const feedMm = Number(config.recibo_avance_mm ?? '2');
  if (!['58mm', '80mm', 'a4', 'letter'].includes(paper) ||
      !Number.isInteger(marginMm) || marginMm < 2 || marginMm > 6 ||
      !Number.isInteger(feedMm) || feedMm < 0 || feedMm > 10 ||
      (config.recibo_dialogo_directo !== undefined && !['true', 'false'].includes(config.recibo_dialogo_directo))) {
    throw new AppError('VALIDACION', 'Papel inválido; margen lateral: 2–6 mm; avance final: 0–10 mm.', 400);
  }
  return { paper, marginMm, feedMm, direct: config.recibo_dialogo_directo === 'true' };
}
