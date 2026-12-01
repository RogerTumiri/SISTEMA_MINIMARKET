import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/dio_client.dart';

class JumboHistoryDialog extends ConsumerStatefulWidget {
  const JumboHistoryDialog({super.key, required this.desde, required this.hasta, this.estadoInicial='VALIDA'});
  final String estadoInicial;
  final DateTime desde, hasta;
  @override
  ConsumerState<JumboHistoryDialog> createState() => _JumboHistoryDialogState();
}

class _JumboHistoryDialogState extends ConsumerState<JumboHistoryDialog> {
  List<dynamic> rows=[];
  int page=1,total=0;
  String state='VALIDA', search='';
  String? error;
  bool loading=true;
  final controller=TextEditingController();
  @override
  void initState(){super.initState();state=widget.estadoInicial;load();}
  @override
  void dispose(){controller.dispose();super.dispose();}
  Future<void> load() async {
    setState((){loading=true;error=null;});
    try {
      final response=await ref.read(dioProvider).get('/ventas/historicas',queryParameters:{
        'desde':'${widget.desde.toIso8601String().substring(0,10)}T00:00:00-04:00',
        'hasta':'${widget.hasta.toIso8601String().substring(0,10)}T23:59:59-04:00',
        'page':page,'limit':50,'estado':state,'search':search});
      if(!mounted)return;
      setState((){rows=response.data['data'] as List;total=(response.data['meta']['total'] as num).toInt();loading=false;});
    } catch(_){if(mounted)setState((){error='No se pudo consultar el historial. Reintenta.';loading=false;});}
  }
  String amount(dynamic v)=>v==null?'Desconocido':num.parse(v.toString()).toStringAsFixed(2);
  @override
  Widget build(BuildContext context)=>Dialog(child:SizedBox(width:1000,height:700,child:Padding(
    padding:const EdgeInsets.all(20),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[const Expanded(child:Text('Historial anterior',style:TextStyle(fontSize:21,fontWeight:FontWeight.bold))),IconButton(onPressed:()=>Navigator.pop(context),icon:const Icon(Icons.close))]),
      const Text('Ventas importadas del sistema anterior.'),
      const SizedBox(height:12),
      TextField(controller:controller,decoration:const InputDecoration(labelText:'Buscar código o descripción',suffixIcon:Icon(Icons.search)),onSubmitted:(v){search=v;page=1;load();}),
      Wrap(spacing:8,children:[for(final option in const [('VALIDA','Válidas'),('PENDIENTE','Pendientes'),('RECHAZADA','Rechazadas')])ChoiceChip(label:Text(option.$2),selected:state==option.$1,onSelected:loading?null:(_){state=option.$1;page=1;load();})]),
      Text('$total líneas · página $page'),
      if(error!=null)TextButton(onPressed:load,child:Text(error!)),
      Expanded(child:loading?const Center(child:CircularProgressIndicator()):ListView.builder(itemCount:rows.length,itemBuilder:(context,i){final r=rows[i] as Map;return Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('${r['codigo']} · ${r['descripcion']}',style:const TextStyle(fontWeight:FontWeight.bold)),
        Text('${r['fecha']} · cantidad ${r['cantidad']} · fila Excel ${r['fila']}'),
        Text('Venta unitaria: Bs. ${amount(r['precio_unitario'])} · importe: Bs. ${amount(r['importe'])}'),
        Text('Compra unitaria: ${amount(r['costo_unitario'])} · costo total: ${amount(r['costo_total'])} · ganancia bruta: ${amount(r['ganancia_bruta'])}'),
        if((r['validacion'] as List).isNotEmpty)Text('Revisión: ${(r['validacion'] as List).join(', ')}'),
        SelectableText('Lote: ${r['lote_id']}',style:Theme.of(context).textTheme.bodySmall),
      ])));})),
      Wrap(alignment:WrapAlignment.end,children:[TextButton(onPressed:loading||page<=1?null:(){page--;load();},child:const Text('Anterior')),TextButton(onPressed:loading||page*50>=total?null:(){page++;load();},child:const Text('Siguiente'))]),
    ])))) ;
}
