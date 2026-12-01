import {
  Entity, PrimaryGeneratedColumn, Column,
  ManyToOne, JoinColumn
} from 'typeorm';
import { Compra } from './compra.entity';
import { Producto } from './producto.entity';

@Entity('compra_items')
export class CompraItem {
  @PrimaryGeneratedColumn('uuid')
  id!: string;

  @Column({ name: 'compra_id' })
  compra_id!: string;

  @ManyToOne(() => Compra, (c) => c.items)
  @JoinColumn({ name: 'compra_id' })
  compra!: Compra;

  @Column({ name: 'producto_id' })
  producto_id!: string;

  @ManyToOne(() => Producto)
  @JoinColumn({ name: 'producto_id' })
  producto!: Producto;

  @Column({ name: 'variante_id', nullable: true })
  variante_id?: string;

  @Column({ type: 'numeric', precision: 12, scale: 3 })
  cantidad!: number;

  @Column({ name: 'precio_unitario', type: 'numeric', precision: 12, scale: 2 })
  precio_unitario!: number;

  @Column({name:'lote_codigo',nullable:true})
  lote_codigo?: string;

  @Column({name:'fecha_vencimiento',type:'date',nullable:true})
  fecha_vencimiento?: string;

  @Column({ name: 'presentacion_nombre', type: 'varchar', length: 60, nullable: true })
  presentacion_nombre?: string | null;

  @Column({ name: 'presentacion_cantidad', type: 'numeric', precision: 12, scale: 3, nullable: true })
  presentacion_cantidad?: number | string | null;

  @Column({ name: 'unidades_por_presentacion', type: 'numeric', precision: 12, scale: 3, nullable: true })
  unidades_por_presentacion?: number | string | null;

  @Column({ name: 'costo_presentacion', type: 'numeric', precision: 12, scale: 2, nullable: true })
  costo_presentacion?: number | string | null;

  @Column({ name: 'costo_unitario', type: 'numeric', precision: 14, scale: 4, nullable: true })
  costo_unitario?: number | string | null;

  @Column({ type: 'numeric', precision: 12, scale: 2 })
  subtotal!: number;
}
