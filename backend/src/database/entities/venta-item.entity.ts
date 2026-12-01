import {
  Entity, PrimaryGeneratedColumn, Column,
  CreateDateColumn, ManyToOne, JoinColumn
} from 'typeorm';
import { Venta } from './venta.entity';
import { Producto } from './producto.entity';

@Entity('venta_items')
export class VentaItem {
  @PrimaryGeneratedColumn('uuid')
  id!: string;

  @Column({ name: 'venta_id' })
  venta_id!: string;

  @ManyToOne(() => Venta, (v) => v.items)
  @JoinColumn({ name: 'venta_id' })
  venta!: Venta;

  @Column({ name: 'producto_id' })
  producto_id!: string;

  @ManyToOne(() => Producto)
  @JoinColumn({ name: 'producto_id' })
  producto!: Producto;

  @Column({ name: 'variante_id', nullable: true })
  variante_id?: string;

  @Column({ name: 'nombre_producto', length: 200 })
  nombre_producto!: string;

  @Column({ name: 'codigo_barras', length: 50, nullable: true })
  codigo_barras?: string;

  @Column({ type: 'numeric', precision: 12, scale: 3 })
  cantidad!: number;

  @Column({ name: 'precio_unitario', type: 'numeric', precision: 12, scale: 2 })
  precio_unitario!: number;

  @Column({ name: 'precio_costo', type: 'numeric', precision: 12, scale: 2 })
  precio_costo!: number;

  @Column({ name: 'descuento_item', type: 'numeric', precision: 12, scale: 2, default: 0 })
  descuento_item!: number;

  @Column({ name: 'presentacion_id', type: 'uuid', nullable: true })
  presentacion_id?: string | null;

  @Column({ name: 'presentacion_nombre', type: 'varchar', length: 60, nullable: true })
  presentacion_nombre?: string | null;

  @Column({ name: 'presentacion_cantidad', type: 'numeric', precision: 12, scale: 3, nullable: true })
  presentacion_cantidad?: number | string | null;

  @Column({ name: 'unidades_por_presentacion', type: 'numeric', precision: 12, scale: 3, nullable: true })
  unidades_por_presentacion?: number | string | null;

  @Column({ name: 'precio_presentacion', type: 'numeric', precision: 12, scale: 2, nullable: true })
  precio_presentacion?: number | string | null;

  @Column({ name: 'costo_unitario', type: 'numeric', precision: 14, scale: 4, nullable: true })
  costo_unitario?: number | string | null;

  @Column({ type: 'numeric', precision: 12, scale: 2 })
  subtotal!: number;

  @Column({ name: 'impuesto_item', type: 'numeric', precision: 12, scale: 2, default: 0 })
  impuesto_item!: number;
}
