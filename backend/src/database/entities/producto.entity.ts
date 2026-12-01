import {
  Entity, PrimaryGeneratedColumn, Column,
  CreateDateColumn, UpdateDateColumn, DeleteDateColumn,
  ManyToOne, JoinColumn
} from 'typeorm';
import { Categoria } from './categoria.entity';
import { Proveedor } from './proveedor.entity';
import { UnidadMedida } from './unidad-medida.entity';

@Entity('productos')
export class Producto {
  @PrimaryGeneratedColumn('uuid')
  id!: string;

  @Column({ name: 'categoria_id', nullable: true })
  categoria_id?: number;

  @ManyToOne(() => Categoria, { nullable: true, eager: false })
  @JoinColumn({ name: 'categoria_id' })
  categoria?: Categoria;

  @Column({ name: 'proveedor_id', nullable: true })
  proveedor_id?: string;

  @ManyToOne(() => Proveedor, { nullable: true, eager: false })
  @JoinColumn({ name: 'proveedor_id' })
  proveedor?: Proveedor;

  @Column({ name: 'unidad_medida_id' })
  unidad_medida_id!: number;

  @ManyToOne(() => UnidadMedida, { eager: true })
  @JoinColumn({ name: 'unidad_medida_id' })
  unidad_medida!: UnidadMedida;

  @Column({ length: 200, unique: true, nullable: true })
  codigo_barras?: string;

  @Column({ length: 200 })
  nombre!: string;

  // Tamaño o contenido comercial ("2 L"). Cada tamaño es un producto distinto.
  @Column({ type: 'varchar', length: 60, nullable: true })
  presentacion?: string | null;

  @Column({ type: 'text', nullable: true })
  descripcion?: string;

  @Column({ type: 'numeric', precision: 12, scale: 2, default: 0 })
  precio_compra!: number;

  @Column({ type: 'numeric', precision: 12, scale: 2 })
  precio_venta!: number;

  // Calculados por las recepciones de compra (costo por unidad base).
  @Column({ name: 'costo_promedio', type: 'numeric', precision: 14, scale: 4, nullable: true })
  costo_promedio?: number | string | null;

  @Column({ name: 'ultimo_costo', type: 'numeric', precision: 14, scale: 4, nullable: true })
  ultimo_costo?: number | string | null;

  // margen_ganancia es columna generada, la leemos pero no escribimos
  @Column({ type: 'numeric', precision: 5, scale: 2, insert: false, update: false, nullable: true })
  margen_ganancia?: number;

  @Column({ type: 'numeric', precision: 12, scale: 3, default: 0 })
  stock_actual!: number;

  @Column({ type: 'numeric', precision: 12, scale: 3, default: 5 })
  stock_minimo!: number;

  @Column({ type: 'numeric', precision: 12, scale: 3, nullable: true })
  stock_maximo?: number;

  @Column({ length: 500, nullable: true })
  imagen_url?: string;

  // La imagen actual es ilustrativa: falta la foto real (migración 026).
  @Column({ name: 'imagen_ilustrativa', default: false })
  imagen_ilustrativa!: boolean;

  @Column({ default: false })
  aplica_impuesto!: boolean;

  @Column({ type: 'numeric', precision: 5, scale: 2, default: 0 })
  porcentaje_impuesto!: number;

  @Column({ default: true })
  activo!: boolean;

  @CreateDateColumn({ type: 'timestamptz' })
  created_at!: Date;

  @UpdateDateColumn({ type: 'timestamptz' })
  updated_at!: Date;

  @DeleteDateColumn({ type: 'timestamptz' })
  deleted_at?: Date;

  @Column({ default: false })
  stock_requiere_conteo!: boolean;
  @Column({ default: false })
  precio_requiere_confirmacion!: boolean;
  @Column({ type: 'date', nullable: true })
  precio_referencia_fecha?: string;

  // Virtual: calculado en app
  get estado_stock(): string {
    if (this.stock_requiere_conteo) return 'REQUIERE_CONTEO';
    if (this.stock_actual <= 0) return 'SIN_STOCK';
    if (this.stock_actual <= this.stock_minimo) return 'CRITICO';
    if (this.stock_actual <= 2 * this.stock_minimo) return 'BAJO';
    return 'NORMAL';
  }
}
