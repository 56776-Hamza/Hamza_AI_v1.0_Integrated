import 'package:flutter/material.dart';
import '../data/local_database.dart';
import '../services/document_ingestion.dart';

class KnowledgeScreen extends StatefulWidget {
  const KnowledgeScreen({super.key});
  @override State<KnowledgeScreen> createState()=>_KnowledgeScreenState();
}
class _KnowledgeScreenState extends State<KnowledgeScreen>{
  final _db=LocalDatabase.instance; final _ingest=DocumentIngestion(); bool _busy=false; String? _error;
  Future<void> _import() async { setState(()=>_busy=true); try {final name=await _ingest.importDocument(); if(name!=null&&mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Indexed $name'))); } catch(e){setState(()=>_error=e.toString());} finally{if(mounted)setState(()=>_busy=false);} }
  Future<void> _delete(String id) async {await _db.deleteDocument(id);setState((){});}
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Knowledge Library')),floatingActionButton:FloatingActionButton.extended(onPressed:_busy?null:_import,icon:const Icon(Icons.upload_file),label:const Text('Import document')),body:FutureBuilder<List<Map<String,Object?>>>(future:_db.getDocuments(),builder:(context,s){final docs=s.data??[];return Column(children:[if(_busy)const LinearProgressIndicator(),if(_error!=null)Padding(padding:const EdgeInsets.all(12),child:Text(_error!,style:const TextStyle(color:Colors.orangeAccent))),Padding(padding:const EdgeInsets.all(16),child:Text('Documents are extracted and indexed locally. Text-based PDF, DOCX, TXT and Markdown are supported. Scanned PDFs require OCR.',style:Theme.of(context).textTheme.bodySmall)),Expanded(child:s.connectionState==ConnectionState.waiting?const Center(child:CircularProgressIndicator()):docs.isEmpty?const Center(child:Text('Your knowledge library is empty. Import a document to begin.')):ListView.builder(itemCount:docs.length,itemBuilder:(context,i){final d=docs[i];return ListTile(leading:const Icon(Icons.description_outlined),title:Text(d['name'] as String),subtitle:Text('${(d['file_type'] as String).toUpperCase()} • ${((d['file_size'] as int)/1024).toStringAsFixed(1)} KB'),trailing:IconButton(icon:const Icon(Icons.delete_outline),onPressed:()=>_delete(d['id'] as String)));}))]);}));
}
